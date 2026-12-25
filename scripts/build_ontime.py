#!/usr/bin/env python3
"""Build FlightDeck/Resources/ontime.sqlite from US DOT on-time records.

    python3 -I scripts/build_ontime.py --work DIR [--last 2026-10] [--evaluate]

Source: Bureau of Transportation Statistics, Marketing Carrier On-Time
Performance (a US Government work), one zip per month from transtats.bts.gov.
US domestic flights only. Dev-only tooling; the app reads the database and
never contacts BTS.

Flights are grouped by the marketing carrier's code and number, because that is
what is printed on a ticket; the operating carrier is kept beside it.

Zips are downloaded one at a time into DIR (each into its own directory), read
without extracting, and deleted after a good build unless --keep-zips is given.
Downloaded files are data: nothing in them is run.
"""
import argparse
import csv
import io
import os
import sqlite3
import sys
import time
import urllib.error
import urllib.request
import zipfile
from bisect import bisect_right
from collections import Counter
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "FlightDeck" / "Resources" / "ontime.sqlite"

URL = ("https://transtats.bts.gov/PREZIP/On_Time_Marketing_Carrier_On_Time_Performance_"
       "Beginning_January_2018_{year}_{month}.zip")

# Lower bounds in minutes of arrival delay; the first bin has none. Must match
# DelayProfile.lowerBounds.
EDGES = [-15, 0, 15, 30, 45, 60, 90, 120, 180]
BINS = len(EDGES) + 1
CANCELLED, DIVERTED = BINS, BINS + 1
SLOTS = BINS + 2
LATE_BIN = 3  # first bin that counts as late: 15 minutes or more (DOT)

# A leg has to be current and have some history to be worth a row.
RECENT_MONTHS = 3
MIN_OPERATIONS = 8

# The strengths the app uses, repeated here so --evaluate can score them.
# Must match OnTimeHistory.
APP_STRENGTHS = (20, 320, 20)  # airport hour, route, flight


def month_list(last, count):
    year, month = map(int, last.split("-"))
    end = year * 12 + month - 1
    return [(i // 12, i % 12 + 1) for i in range(end - count + 1, end + 1)]


def fetch(work, year, month):
    """The month's zip, downloading it if it is not there. None if BTS has no
    such file."""
    folder = work / f"zip_{year}_{month}"
    target = folder / "data.zip"
    if target.exists():
        return target
    folder.mkdir(parents=True, exist_ok=True)
    part = folder / "data.zip.part"
    try:
        with urllib.request.urlopen(URL.format(year=year, month=month), timeout=120) as response, open(part, "wb") as out:
            while chunk := response.read(1 << 20):
                out.write(chunk)
    except urllib.error.HTTPError as error:
        part.unlink(missing_ok=True)
        if error.code == 404:
            return None
        # A refusal is an answer. Do not retry or look for another way in.
        sys.exit(f"BTS answered {error.code} for {year}-{month:02d}; stopping.")
    part.rename(target)
    time.sleep(8)
    return target


def add(table, key, outcome):
    counts = table.get(key)
    if counts is None:
        counts = table[key] = [0] * SLOTS
    counts[outcome] += 1


def read_month(path, year, month):
    """One month, reduced to counts."""
    data = {
        "ym": year * 12 + month - 1, "month": month,
        "legs": {}, "route": {}, "slot": {}, "airline": {}, "national": [0] * SLOTS,
        "cells": {},  # (leg, hour) -> [late, arrived], for --evaluate
        "rows": 0, "duplicates": 0, "flagged": 0, "unusable": 0,
        "early": [0, 0], "long": [0, 0],  # [flights, minutes past the edge]
    }
    seen = set()
    with zipfile.ZipFile(path) as archive:
        name = next(n for n in archive.namelist() if n.lower().endswith(".csv"))
        reader = csv.reader(io.TextIOWrapper(archive.open(name), encoding="latin-1", newline=""))
        column = {title.strip(): i for i, title in enumerate(next(reader))}
        pick = [column[title] for title in (
            "FlightDate", "DayOfWeek", "IATA_Code_Marketing_Airline", "Flight_Number_Marketing_Airline",
            "IATA_Code_Operating_Airline", "Origin", "Dest", "CRSDepTime", "CRSArrTime",
            "ArrDelay", "Cancelled", "Diverted", "Duplicate")]
        for row in reader:
            data["rows"] += 1
            try:
                date, dow, airline, number, operator, origin, dest, dep, arr, delay, cancelled, diverted, flag = (
                    row[i] for i in pick)
                number, dep, arr, weekday = int(number), int(dep), int(arr), int(dow) % 7  # 0 = Sunday
                if not (len(airline) == 2 and len(origin) == 3 and len(dest) == 3):
                    raise ValueError
                if float(cancelled or 0):
                    outcome, minutes = CANCELLED, None
                elif float(diverted or 0):
                    outcome, minutes = DIVERTED, None
                else:
                    minutes = float(delay)
                    outcome = bisect_right(EDGES, minutes)
            except (ValueError, IndexError):
                data["unusable"] += 1
                continue

            # A codeshare appears once, under one marketing carrier. Guard
            # against a repeated row anyway, and count what turns up.
            identity = (date, airline, number, origin, dest, dep)
            if identity in seen:
                data["duplicates"] += 1
                continue
            seen.add(identity)
            if flag == "Y":
                data["flagged"] += 1

            departure = (dep // 100 * 60 + dep % 100) % 1440
            arrival = (arr // 100 * 60 + arr % 100) % 1440
            hour = departure // 60
            key = (airline, number, origin, dest)
            leg = data["legs"].get(key)
            if leg is None:
                leg = data["legs"][key] = [[0] * SLOTS, Counter(), Counter(), Counter()]
            leg[0][outcome] += 1
            leg[1][operator] += 1
            leg[2][departure, arrival] += 1
            leg[3][weekday] += 1
            add(data["route"], (origin, dest, airline), outcome)
            add(data["slot"], (origin, hour), outcome)
            add(data["airline"], airline, outcome)
            data["national"][outcome] += 1

            if minutes is not None:
                cell = data["cells"].get((key, hour))
                if cell is None:
                    cell = data["cells"][key, hour] = [0, 0]
                cell[0] += outcome >= LATE_BIN
                cell[1] += 1
                if minutes < EDGES[0]:
                    data["early"][0] += 1
                    data["early"][1] += EDGES[0] - minutes
                elif minutes >= EDGES[-1]:
                    data["long"][0] += 1
                    data["long"][1] += minutes - EDGES[-1]
    return data


def merged(months, name):
    total = {}
    for data in months:
        for key, counts in data[name].items():
            have = total.get(key)
            total[key] = list(counts) if have is None else [a + b for a, b in zip(have, counts)]
    return total


def leg_totals(months):
    total = {}
    for data in months:
        for key, leg in data["legs"].items():
            have = total.get(key)
            total[key] = list(leg[0]) if have is None else [a + b for a, b in zip(have, leg[0])]
    return total


def pack(counts):
    """Twelve unsigned LEB128 varints: ten bins, cancelled, diverted."""
    out = bytearray()
    for value in counts:
        while value >= 0x80:
            out.append(value & 0x7F | 0x80)
            value >>= 7
        out.append(value)
    return bytes(out)


def commonest(counter):
    """Most frequent key; the smallest wins a tie, so output is stable."""
    return min(counter.items(), key=lambda item: (-item[1], item[0]))[0]


def flight_rows(months):
    totals = leg_totals(months)
    recent = {data["ym"] for data in months[-RECENT_MONTHS:]}
    # The latest month each leg actually flew, not merely appeared on a schedule.
    latest = {}
    for data in months:
        for key, leg in data["legs"].items():
            if sum(leg[0]) > leg[0][CANCELLED]:
                latest[key] = data
    for key in sorted(totals):
        counts, data = totals[key], latest.get(key)
        if data is None or data["ym"] not in recent or sum(counts) - counts[CANCELLED] < MIN_OPERATIONS:
            continue
        _, operators, times, weekdays = data["legs"][key]
        airline, number, origin, dest = key
        operator = commonest(operators)
        departure, arrival = commonest(times)
        # One stray date should not add a weekday, unless there is nothing else.
        days = [d for d, n in weekdays.items() if n >= 2] or list(weekdays)
        yield (airline, number, origin, dest, None if operator == airline else operator,
               departure, arrival, sum(1 << d for d in days), data["ym"], pack(counts))


def write(months, missing):
    name = lambda ym: f"{ym // 12}-{ym % 12 + 1:02d}"
    flights = list(flight_rows(months))
    routes = sorted(merged(months, "route").items())
    slots = sorted(merged(months, "slot").items())
    airlines = sorted(merged(months, "airline").items())
    by_month = sorted((data["month"], data["national"]) for data in months)
    national = [sum(column) for column in zip(*(data["national"] for data in months))]
    meta = {
        "first_month": name(months[0]["ym"]),
        "last_month": name(months[-1]["ym"]),
        "missing_months": ",".join(f"{y}-{m:02d}" for y, m in missing),
        "source": "U.S. DOT Bureau of Transportation Statistics, Marketing Carrier On-Time Performance",
        "source_rows": str(sum(data["rows"] for data in months)),
        "flight_rows": str(len(flights)),
        "route_rows": str(len(routes)),
        "slot_rows": str(len(slots)),
    }

    OUT.parent.mkdir(parents=True, exist_ok=True)
    scratch = OUT.with_suffix(".sqlite.new")
    scratch.unlink(missing_ok=True)
    db = sqlite3.connect(scratch)
    db.executescript("""
        CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
        CREATE TABLE flight(airline TEXT NOT NULL, number INTEGER NOT NULL, origin TEXT NOT NULL,
            destination TEXT NOT NULL, operator TEXT, departure INTEGER NOT NULL, arrival INTEGER NOT NULL,
            weekdays INTEGER NOT NULL, last_seen INTEGER NOT NULL, outcomes BLOB NOT NULL,
            PRIMARY KEY(airline, number, origin, destination)) WITHOUT ROWID;
        CREATE TABLE route(origin TEXT NOT NULL, destination TEXT NOT NULL, airline TEXT NOT NULL,
            outcomes BLOB NOT NULL, PRIMARY KEY(origin, destination, airline)) WITHOUT ROWID;
        CREATE TABLE slot(origin TEXT NOT NULL, hour INTEGER NOT NULL, outcomes BLOB NOT NULL,
            PRIMARY KEY(origin, hour)) WITHOUT ROWID;
        CREATE TABLE airline(airline TEXT PRIMARY KEY, outcomes BLOB NOT NULL) WITHOUT ROWID;
        CREATE TABLE month(month INTEGER PRIMARY KEY, outcomes BLOB NOT NULL);
        CREATE TABLE national(id INTEGER PRIMARY KEY, outcomes BLOB NOT NULL);
    """)
    with db:
        db.executemany("INSERT INTO meta VALUES(?, ?)", sorted(meta.items()))
        db.executemany("INSERT INTO flight VALUES(?,?,?,?,?,?,?,?,?,?)", flights)
        db.executemany("INSERT INTO route VALUES(?,?,?,?)", ((*key, pack(c)) for key, c in routes))
        db.executemany("INSERT INTO slot VALUES(?,?,?)", ((*key, pack(c)) for key, c in slots))
        db.executemany("INSERT INTO airline VALUES(?,?)", ((key, pack(c)) for key, c in airlines))
        db.executemany("INSERT INTO month VALUES(?,?)", ((key, pack(c)) for key, c in by_month))
        db.execute("INSERT INTO national VALUES(1, ?)", (pack(national),))
        db.execute("CREATE INDEX flight_route ON flight(origin, destination)")
    db.execute("VACUUM")
    db.close()
    os.replace(scratch, OUT)

    print(f"wrote {OUT.name}: {OUT.stat().st_size:,} bytes; {meta}")
    print(f"airlines {len(airlines)}, months {len(by_month)}")
    arrived = sum(national[:BINS])
    print(f"national: {sum(national):,} flights, late {sum(national[LATE_BIN:BINS]) / arrived:.4%} of arrivals, "
          f"cancelled {national[CANCELLED] / sum(national):.4%}, diverted {national[DIVERTED] / sum(national):.4%}")


def evaluate(months, held):
    """Brier score of "arrives 15+ late" for the held-out month, predicted
    from the others, for a grid of shrinkage strengths."""
    test = months[held]
    train = months[:held] + months[held + 1:]
    rate = lambda c: (sum(c[LATE_BIN:BINS]), sum(c[:BINS]))
    legs = {k: rate(c) for k, c in leg_totals(train).items()}
    routes = {k: rate(c) for k, c in merged(train, "route").items()}
    slots = {k: rate(c) for k, c in merged(train, "slot").items()}
    airlines = {k: rate(c) for k, c in merged(train, "airline").items()}
    late, arrived = map(sum, zip(*(rate(data["national"]) for data in train)))
    national = late / arrived

    cells = []
    for (key, hour), (hits, n) in test["cells"].items():
        airline, _, origin, dest = key
        cells.append((hits, n, slots.get((origin, hour), (0, 0)), routes.get((origin, dest, airline), (0, 0)),
                      legs.get(key, (0, 0)), airlines.get(airline, (0, 0))))
    total = sum(cell[1] for cell in cells)

    def toward(level, prior, strength):
        hits, n = level
        return (hits + strength * prior) / (n + strength) if n + strength else prior

    def brier(predict):
        score = 0.0
        for cell in cells:
            hits, n = cell[0], cell[1]
            p = predict(cell)
            score += hits * (1 - p) ** 2 + (n - hits) * p * p
        return score / total

    grid = (5, 10, 20, 40, 80, 160, 320)
    slot_p = lambda c, s: toward(c[2], national, s)
    route_p = lambda c, s, r: toward(c[3], slot_p(c, s), r)
    full_p = lambda c, s, r, f: toward(c[4], route_p(c, s, r), f)

    print(f"\nholdout {test['ym'] // 12}-{test['month']:02d}: {total:,} arrivals, "
          f"actual late {sum(c[0] for c in cells) / total:.4f}, training national {national:.4f}")
    base = brier(lambda c: national)
    show = lambda label, score: print(f"  {label:44s}{score:.5f}  skill {1 - score / base:+.2%}")
    show("national rate", base)
    best_s = min(grid, key=lambda s: brier(lambda c: slot_p(c, s)))
    show(f"+ airport hour (strength {best_s})", brier(lambda c: slot_p(c, best_s)))
    best_s, best_r = min(((s, r) for s in grid for r in grid), key=lambda p: brier(lambda c: route_p(c, *p)))
    show(f"+ route (strengths {best_s}, {best_r})", brier(lambda c: route_p(c, best_s, best_r)))
    best = min(((s, r, f) for s in grid for r in grid for f in grid), key=lambda p: brier(lambda c: full_p(c, *p)))
    show(f"+ flight (strengths {best})", brier(lambda c: full_p(c, *best)))
    s, r, f = APP_STRENGTHS
    show(f"app: airport hour only ({s})", brier(lambda c: slot_p(c, s)))
    show(f"app: + route ({r})", brier(lambda c: route_p(c, s, r)))
    show(f"app: + flight ({f})", brier(lambda c: full_p(c, s, r, f)))
    # Not used by the app: would an airline-wide correction be worth a level?
    shifted = lambda c: min(max(slot_p(c, s) + toward(c[5], national, s) - national, 0.01), 0.99)
    show("not used: airport hour + airline shift", brier(shifted))
    show("not used: ... + route + flight", brier(lambda c: toward(c[4], toward(c[3], shifted(c), r), f)))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--work", required=True, type=Path, help="directory for downloads")
    parser.add_argument("--last", default="2026-10", help="newest month to use, YYYY-MM")
    parser.add_argument("--months", type=int, default=12)
    parser.add_argument("--evaluate", action="store_true", help="also score the shrinkage strengths")
    parser.add_argument("--keep-zips", action="store_true")
    args = parser.parse_args()

    months, missing, zips = [], [], []
    for year, month in month_list(args.last, args.months):
        path = fetch(args.work, year, month)
        if path is None:
            missing.append((year, month))
            continue
        data = read_month(path, year, month)
        print(f"{year}-{month:02d}: {data['rows']:,} rows, {data['duplicates']} duplicates, "
              f"{data['flagged']} flagged Duplicate=Y, {data['unusable']} unusable", flush=True)
        months.append(data)
        zips.append(path)
    if not months:
        sys.exit("no months available")

    write(months, missing)
    for side, label in (("early", "minutes beyond 15 early"), ("long", "minutes beyond 180 late")):
        count, minutes = (sum(data[side][i] for data in months) for i in (0, 1))
        print(f"mean {label}: {minutes / max(count, 1):.1f} over {count:,} flights")
    if args.evaluate:
        evaluate(months, len(months) - 1)
        if len(months) > 4:
            evaluate(months, len(months) - 4)  # a second month, as a check
    if not args.keep_zips:
        for path in zips:
            path.unlink()


if __name__ == "__main__":
    main()
