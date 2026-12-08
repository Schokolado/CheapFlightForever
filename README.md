# CheapFlight Forever

**"Time is money, friend? Forget time — ALL THAT MATTERS IS SAVING THAT JUICY GOLD!"**

**CheapFlight Forever** is a **World of Warcraft: Forever** (`Interface: 16001`) addon built for penny-pinching, coin-hoarding, certified greedy goblins who refuse to overpay a single copper at the Flight Master.

In WoW Forever, Blizzard's automatic flight router picks the *shortest* path — **not the cheapest one**. That means flying "direct" can quietly rob your coin pouch blind when hopping off at a stopover and buying a separate ticket costs way less! We don't care if it takes an extra minute or two — **we want that shiny gold staying right in our bags where it belongs.**

---

## Why Overpay Like a Chump?
Take a trip from **Undercity** to **Rog'mar, Riverglades**:
- **Blizzard's "Direct" Route** (Undercity → Tarren Mill → Hammerfall → Rog'mar): **~16s 90c** — *absolute robbery!*
- **The Greedy Goblin Split Route** (Undercity → **Kargath, Badlands** → separate ticket to **Rog'mar**): **~12s 60c** — **you pocket 4s 30c (25% off!)** for barely 40 extra seconds in the air!

Or try **The Sepulcher** to **Booty Bay**: split it via **Undercity → Kargath** and **keep over 12 silver** in your own pockets!

CheapFlight Forever hunts down every single one of these deals across Eastern Kingdoms and Kalimdor and tells you:
- **Exact savings** (in glorious silver, copper, and %)
- **Where to hop off** (1, 2, or 3+ stops — however many it takes to squeeze out every last copper!)
- **Which switch to take next**, highlighted right on the Flight Master map (`1: FLY HERE`, `2: SWITCH`, `GOAL`)
- **Estimated flight times** (just in case you *mildly* care how long the detour is — though let's be honest, gold comes first)

---

## Goblin-Approved Features
- **Instant Two-Column Tooltips**: Hover over any node on the Flight Master map to see a crisp **Split Total vs. Direct** comparison and a clean bulleted list of stops with aligned **Cost** and **Time** columns.
- **Built-In WoW Forever Flight Database (`Base DB`)**: Pre-loaded with WoW Forever's complete Eastern Kingdoms & Kalimdor flight network (67 hubs, 288 routes) and auto-localized to your client language (`enUS`, `deDE`, `frFR`, etc.) — so you start hoarding gold on **Day 1**, even before visiting every hub!
- **Automatic Live Price & Reputation Learning**: Simply opening any Flight Master records your exact live fares (including faction reputation discounts like Honored 10% off and the 50% Frequent Flier perk), overriding fallback estimates with your real prices.
- **Map Savings Badges & Right-Click Locking**:
  - Bright green **`$`** badges mark every destination on the flight map where you can beat the direct fare.
  - **Right-click** any map node to inspect it in the **CheapFlight Planner** without accidentally launching an overpriced direct flight.
- **Docked Cheapest Route Planner**:
  - Searchable destination list sorted by **biggest gold savings first**, plus a **Deals only** filter.
  - Scrollable step-by-step route breakdown with one-click **Fly Step 1** (plus **Fly Direct** if you're ever in a bizarre rush).
- **Active Trip Tracker & Optional Auto-Board**:
  - Tracks your multi-stop journey automatically across every stopover.
  - Enable **Auto-board next leg** (or `/cf autoboard`) so clicking a transit Flight Master skips gossip and launches your next cheap leg with a single click! *(Hold **Shift** while clicking to pause.)*
- **Lifetime Savings Counter**: Watch your greed pay off! Tracks exact real copper saved (`original direct fare − total actually paid`) for **This Character** and **Account-Wide** right in the panel header (`Saved: ...`) and via `/cf savings`.
- **Direct vs. Split Flight Time Estimates**: Compares direct vs. split flight durations using WoW Forever's path lengths and refines them automatically from your real flights (adapting to speed perks too).
- **Share Prices with Fellow Goblins**: Export and import learned price tables with guildmates via `/cf export` and `/cf import`.

---

## Installation
1. Copy the `CheapFlightForever` folder into your WoW Forever AddOns directory:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\CheapFlightForever
   ```
   *(Make sure `CheapFlightForever.toc` sits directly inside `CheapFlightForever/`.)*
2. Restart WoW Forever (or type `/reload` when updating).
3. Talk to any Flight Master, spot the green `$` deals, and start pocketing that juicy gold!

---

## Slash Commands
- `/cf help` — List all commands
- `/cf status` — Show learned hubs and lifetime savings
- `/cf savings` — Brag about your character & account-wide lifetime savings
- `/cf autoboard` — Toggle auto-boarding the next leg at transit Flight Masters
- `/cf toggle` — Show or hide the CheapFlight Planner panel at the Flight Master
- `/cf cancel` — Cancel your active multi-stop journey tracker
- `/cf export` — Export learned flight prices to share (`CFF1|...`)
- `/cf import` — Import a shared `CFF1|...` price string
- `/cf reset` — Clear this character's learned prices on the current continent *(keeps your lifetime savings!)*
- `/cf resetsavings` — Reset this character's lifetime savings counter
