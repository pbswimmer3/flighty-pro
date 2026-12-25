import SwiftUI

/// Where the data comes from, in the words each source asks for, and the MIT
/// notice for the bundled airport list.
struct AcknowledgementsView: View {
    private static let mitLicense = """
    The MIT License (MIT)

    Copyright (c) 2014 mwgg

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """

    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var live: LiveStore

    var body: some View {
        List {
            Group {
                Section(header: Text("Data sources").foregroundStyle(Theme.textSecondary)) {
                    source("Live aircraft positions", "© adsb.lol contributors, available under the Open Database License (ODbL) 1.0.",
                           links: [("adsb.lol", "https://www.adsb.lol"), ("Licence", "https://opendatacommons.org/licenses/odbl/1-0/")])
                    source("On-time records and usual times", "US Bureau of Transportation Statistics, \(OnTimeHistory.shared.coverage). Not endorsed by the BTS.",
                           links: [("transtats.bts.gov", "https://www.transtats.bts.gov")])
                    source("Airport status", "US Federal Aviation Administration. Not endorsed by the FAA.",
                           links: [("nasstatus.faa.gov", "https://nasstatus.faa.gov")])
                    source("Airport weather", "National Oceanic and Atmospheric Administration. Not endorsed by NOAA.",
                           links: [("aviationweather.gov", "https://aviationweather.gov")])
                    source("Routes by flight number", "Virtual Radar Server standing data, public domain (CC0).",
                           links: [("Source", "https://github.com/vradarserver/standing-data")])
                    source("Airline names and codes", "Wikidata, public domain (CC0).",
                           links: [("wikidata.org", "https://www.wikidata.org")])
                    if settings.hasHadOwnKey {
                        source("Flight data", "AeroDataBox", links: [("aerodatabox.com", "https://aerodatabox.com")])
                    }
                    if live.isAvailable {
                        source("Live flight data", "FlightByte. For airports in Norway, flight data from Avinor.",
                               links: [("flightbyte.dev", "https://flightbyte.dev"), ("avinor.no", "https://www.avinor.no")])
                    }
                    source("Maps", "Apple Maps")
                }

                Section(header: Text("Airport data").foregroundStyle(Theme.textSecondary)) {
                    Text("World airport list from mwgg/Airports, MIT License")
                        .scaledFont(14, weight: .semibold)
                    Text(Self.mitLicense)
                        .scaledFont(11, weight: .regular, design: .monospaced)
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                }

                Section(header: Text("Built with").foregroundStyle(Theme.textSecondary)) {
                    Text("SwiftUI, MapKit, SF Symbols. No third-party code.")
                        .scaledFont(14, weight: .medium)
                }
            }
            .listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func source(_ name: String, _ detail: String, links: [(String, String)] = []) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .scaledFont(14, weight: .semibold)
            Text(detail)
                .scaledFont(13)
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 20) {
                ForEach(links, id: \.1) { title, address in
                    if let url = URL(string: address) { Link(title, destination: url) }
                }
            }
            .scaledFont(13, weight: .medium)
            // Two links in one row would otherwise both fire on any tap.
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}
