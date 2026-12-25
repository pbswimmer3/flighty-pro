# Monetization

Evidence and links are in research-market.md, sections 1, 3 and 4. Figures marked "estimate" are judgement.

## Choice

**Free app with one optional one-time purchase: Flight Dash Plus, $14.99, Family Sharing on.**

## Options considered

| Option | For | Against | Verdict |
|---|---|---|---|
| One-time unlock | Occasional flyers say they reject yearly fees. Nothing here costs money per use | No repeat income | **Chosen** |
| Subscription | How most rivals charge ($20 a year is the travel median) | Hard to justify without gates and push alerts. No running cost to cover | Only if a relay is hosted |
| Per-trip pass ($1.99 to $4.99) | Reviewers ask for one, two newcomers sell one | Only fair with paid live data behind it | Best fit if a relay is hosted |
| Paid up front | Simple | An unknown app against excellent free ones | No |
| Ads | None of the user's money | Hurts trust, adds tracking, tiny income at this size | No |

## Price against others

| App | Price |
|---|---|
| Flighty Pro | $59.99 a year, $299 lifetime |
| Plane Finder | $29.99 a year |
| Flight Passport | $19.99 lifetime |
| Now Boarding | $9.99 |
| **Flight Dash Plus** | **$14.99 once** |

The price has not been tested with buyers. $9.99 and $19.99 are the sensible alternatives to try.

## Free and paid

Everything in the starting version stays free for everyone, so nobody loses anything and no special case
is needed for TestFlight users.

- **Free:** unlimited flights, all imports, live tracking and map, alerts, widgets, Live Activity,
  forecasts for your own flights, connection check, airports, the whole logbook, export.
- **Plus:** compare every flight on a US route by its on-time record before booking; backup flights for the
  same route when yours goes wrong. The first three route comparisons are free.

**A weak spot to know about.** Each of four months was predicted from the other eleven. Knowing a flight's own
history beat the plain national rate by 5.8% on average (Brier score), and 3.7 points of that came from the
airport and time of day alone. In October 2026 the flight number added nothing. The method was tuned on the
same months, so even these gains are slightly generous. The records are real and differ a lot between flights
at the same hour, which makes them useful for comparing, but they do not foresee a late flight. The purchase
screen says so, and no copy may promise more.
Backup flights are the more dependable half of Plus.

Plus covers flights within the US only. The purchase screen has to say that before the price.

## Product

| Field | Value |
|---|---|
| Type | Non-consumable |
| Product ID | `com.personal.flightdeck.plus` |
| Reference name | Flight Dash Plus |
| Price | $14.99 (US), Apple's equivalents elsewhere |
| Family Sharing | On |

## First-year revenue (estimate)

After Apple's 15% under the Small Business Program, one sale is $12.74.

| Case | Downloads | Buy | Sales | Income |
|---|---|---|---|---|
| Low | 500 | 1% | 5 | about $64 |
| Mid | 3,000 | 2% | 60 | about $764 |
| High | 25,000 | 3% | 750 | about $9,555 |

No published conversion rate for one-time unlocks in this category was found, so the "buy" column is a guess.

## If live data is hosted later

AeroDataBox Starter is $19 a month for about 1,500 flights. A typical user (two flights a month) costs about
$0.025 a month and a heavy one (eight) about $0.10, before the fixed fee. A one-time price cannot carry a
running cost for ever, so sell that as a trip pass or a subscription, separate from Plus.
