#!/usr/bin/env python3
"""Build FlightDeck/Resources/airlines.json: IATA code, ICAO code, name.

    python3 scripts/build_airlines.py

Source: Wikidata (CC0, no attribution required). Dev-only tooling; the app
reads the JSON and never contacts Wikidata. Airlines that have closed are left
out, because IATA hands their codes to somebody else.
"""
import json
import re
import urllib.parse
import urllib.request
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "FlightDeck" / "Resources" / "airlines.json"

QUERY = """
SELECT ?iata ?icao ?name ?links ?closed WHERE {
  ?airline wdt:P229 ?iata ; wdt:P230 ?icao ; wikibase:sitelinks ?links ; rdfs:label ?name .
  FILTER(LANG(?name) = "en")
  OPTIONAL { ?airline wdt:P576 ?closed }
}
"""

# Two live airlines can share a code on Wikidata, and some labels are formal.
# These are the carriers people actually type, checked by hand.
FIXED = {
    "AA": ("AAL", "American Airlines"), "DL": ("DAL", "Delta Air Lines"), "UA": ("UAL", "United Airlines"),
    "WN": ("SWA", "Southwest Airlines"), "AS": ("ASA", "Alaska Airlines"), "B6": ("JBU", "JetBlue"),
    "F9": ("FFT", "Frontier Airlines"), "NK": ("NKS", "Spirit Airlines"), "G4": ("AAY", "Allegiant Air"),
    "HA": ("HAL", "Hawaiian Airlines"), "SY": ("SCX", "Sun Country Airlines"), "MX": ("MXY", "Breeze Airways"),
    "OO": ("SKW", "SkyWest Airlines"), "YX": ("RPA", "Republic Airways"), "MQ": ("ENY", "Envoy Air"),
    "9E": ("EDV", "Endeavor Air"), "OH": ("JIA", "PSA Airlines"), "PT": ("PDT", "Piedmont Airlines"),
    "QX": ("QXE", "Horizon Air"), "YV": ("ASH", "Mesa Airlines"), "ZW": ("AWI", "Air Wisconsin"),
    "G7": ("GJS", "GoJet Airlines"), "C5": ("UCA", "CommuteAir"), "XP": ("VXP", "Avelo Airlines"),
    "AC": ("ACA", "Air Canada"), "WS": ("WJA", "WestJet"), "BA": ("BAW", "British Airways"),
    "VS": ("VIR", "Virgin Atlantic"), "U2": ("EZY", "easyJet"), "FR": ("RYR", "Ryanair"),
    "LH": ("DLH", "Lufthansa"), "AF": ("AFR", "Air France"), "KL": ("KLM", "KLM"), "IB": ("IBE", "Iberia"),
    "EI": ("EIN", "Aer Lingus"), "LX": ("SWR", "Swiss"), "OS": ("AUA", "Austrian Airlines"),
    "TK": ("THY", "Turkish Airlines"), "EK": ("UAE", "Emirates"), "QR": ("QTR", "Qatar Airways"),
    "EY": ("ETD", "Etihad Airways"), "SQ": ("SIA", "Singapore Airlines"), "CX": ("CPA", "Cathay Pacific"),
    "QF": ("QFA", "Qantas"), "NZ": ("ANZ", "Air New Zealand"), "NH": ("ANA", "All Nippon Airways"),
    "JL": ("JAL", "Japan Airlines"), "KE": ("KAL", "Korean Air"), "OZ": ("AAR", "Asiana Airlines"),
    "AI": ("AIC", "Air India"), "6E": ("IGO", "IndiGo"), "AM": ("AMX", "Aeromexico"), "Y4": ("VOI", "Volaris"),
    "VB": ("VIV", "Viva"), "LA": ("LAN", "LATAM Airlines"), "AV": ("AVA", "Avianca"), "CM": ("CMP", "Copa Airlines"),
    "AZ": ("ITY", "ITA Airways"), "SK": ("SAS", "Scandinavian Airlines"), "AY": ("FIN", "Finnair"),
    "TP": ("TAP", "TAP Air Portugal"), "W6": ("WZZ", "Wizz Air"), "VY": ("VLG", "Vueling"),
    "DY": ("NOZ", "Norwegian"), "FI": ("ICE", "Icelandair"), "LO": ("LOT", "LOT Polish Airlines"),
}


def rows():
    url = "https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": QUERY, "format": "json"})
    request = urllib.request.Request(url, headers={"User-Agent": "airline-code-table/1.0", "Accept": "application/json"})
    with urllib.request.urlopen(request, timeout=55) as response:
        for row in json.load(response)["results"]["bindings"]:
            yield {key: value["value"] for key, value in row.items()}


def main():
    best = {}
    for row in rows():
        iata, icao, name = row["iata"].strip().upper(), row["icao"].strip().upper(), row["name"].strip()
        if "closed" in row or not re.fullmatch(r"[A-Z0-9]{2}", iata) or iata.isdigit() or not re.fullmatch(r"[A-Z]{3}", icao):
            continue
        # The most written-about airline is the one people mean.
        score = int(row["links"])
        if iata not in best or score > best[iata][0]:
            best[iata] = (score, icao, name)
    table = {iata: (icao, name) for iata, (_, icao, name) in best.items()}
    table.update(FIXED)
    lines = [json.dumps([iata, *table[iata]], ensure_ascii=False) for iata in sorted(table)]
    OUT.write_text("[\n" + ",\n".join(lines) + "\n]\n", encoding="utf-8")
    print(f"{len(table)} airlines, {OUT.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
