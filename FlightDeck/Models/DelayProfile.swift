import Foundation

/// How a group of past flights turned out: a histogram of arrival delay for
/// those that landed where they were going, plus those cancelled or diverted.
///
/// Counts are `Double` because blending adds fractions of a prior to them.
struct DelayProfile: Equatable, Hashable {

    /// Lower edge of each bin, in minutes of arrival delay; the first is open
    /// below and the last open above. Must match `scripts/build_ontime.py`.
    static let lowerBounds: [Double] = [-.infinity, -15, 0, 15, 30, 45, 60, 90, 120, 180]

    static var binCount: Int { lowerBounds.count }

    /// US DOT counts an arrival 15 or more minutes behind schedule as late.
    private static let lateBin = 3

    /// The two open bins have no width, so they fall away exponentially. These
    /// are the mean minutes beyond each edge in the BTS flights themselves.
    private static let earlyTailMinutes = 8.4
    private static let longTailMinutes = 154.0

    /// Flights that arrived, by delay. Always `binCount` long.
    private(set) var bins: [Double]
    var cancelled: Double
    var diverted: Double

    var arrived: Double { bins.reduce(0, +) }
    var total: Double { arrived + cancelled + diverted }

    /// Missing bins are zero and extra ones are dropped, so a bad input can't
    /// break the arithmetic later.
    init(bins: [Double] = [], cancelled: Double = 0, diverted: Double = 0) {
        let count = Self.lowerBounds.count
        self.bins = Array((bins + Array(repeating: 0, count: count)).prefix(count))
        self.cancelled = cancelled
        self.diverted = diverted
    }

    // MARK: - Chances

    /// Of the flights that arrived, the share no more than this late. Negative
    /// minutes mean early. Zero when nothing arrived, so check `arrived`.
    func chanceOfArriving(withinMinutes minutes: Double) -> Double {
        let arrived = self.arrived
        guard arrived > 0 else { return 0 }
        var flights = 0.0
        for (index, count) in bins.enumerated() {
            flights += count * Self.share(ofBin: index, below: minutes)
        }
        return min(max(flights / arrived, 0), 1)
    }

    /// Of the flights that arrived, the share less than 15 minutes late.
    var chanceOnTime: Double {
        let arrived = self.arrived
        guard arrived > 0 else { return 0 }
        return bins.prefix(Self.lateBin).reduce(0, +) / arrived
    }

    /// Of all the flights, the share cancelled.
    var chanceCancelled: Double {
        total > 0 ? cancelled / total : 0
    }

    /// The arrival delay in minutes that this fraction of arrivals stayed
    /// within: 0.5 is the middle flight, 0.8 a bad-but-ordinary day. Same 0–1
    /// scale as `ArrivalForecaster.percentile`.
    func delay(atPercentile percentile: Double) -> Int {
        let arrived = self.arrived
        guard arrived > 0 else { return 0 }
        // The tails never end, so stop just short of certainty.
        let target = min(max(percentile, 0.001), 0.999) * arrived
        var before = 0.0
        for (index, count) in bins.enumerated() where count > 0 {
            if before + count >= target || index == bins.count - 1 {
                let fraction = min(max((target - before) / count, 0), 1)
                return Int(Self.minutes(inBin: index, at: fraction).rounded())
            }
            before += count
        }
        // Only reachable through rounding in the running sum.
        return Int(Self.lowerBounds[bins.count - 1])
    }

    // MARK: - Combining

    /// Shrinkage: adds the prior as if it were `strength` more flights. A
    /// group with little history ends up looking like the prior, one with a lot
    /// barely moves.
    func blended(with prior: DelayProfile, strength: Double) -> DelayProfile {
        let weight = prior.total
        guard weight > 0, strength > 0 else { return self }
        return self + prior.scaled(by: strength / weight)
    }

    static func + (lhs: DelayProfile, rhs: DelayProfile) -> DelayProfile {
        DelayProfile(bins: zip(lhs.bins, rhs.bins).map { $0 + $1 },
                     cancelled: lhs.cancelled + rhs.cancelled,
                     diverted: lhs.diverted + rhs.diverted)
    }

    private func scaled(by factor: Double) -> DelayProfile {
        DelayProfile(bins: bins.map { $0 * factor },
                     cancelled: cancelled * factor,
                     diverted: diverted * factor)
    }

    // MARK: - Shape inside a bin

    /// How much of a bin lies below `minutes`, from 0 to 1. Flights are taken
    /// to be spread evenly across a closed bin.
    private static func share(ofBin index: Int, below minutes: Double) -> Double {
        if index == 0 {
            let edge = lowerBounds[1]
            return minutes >= edge ? 1 : exp((minutes - edge) / earlyTailMinutes)
        }
        let low = lowerBounds[index]
        guard minutes > low else { return 0 }
        if index == lowerBounds.count - 1 {
            return 1 - exp(-(minutes - low) / longTailMinutes)
        }
        return min((minutes - low) / (lowerBounds[index + 1] - low), 1)
    }

    /// The reverse of `share`: where in the bin a given fraction of it falls.
    private static func minutes(inBin index: Int, at fraction: Double) -> Double {
        if index == 0 {
            return lowerBounds[1] + earlyTailMinutes * log(max(fraction, 0.001))
        }
        let low = lowerBounds[index]
        if index == lowerBounds.count - 1 {
            return low - longTailMinutes * log(max(1 - fraction, 0.001))
        }
        return low + fraction * (lowerBounds[index + 1] - low)
    }
}
