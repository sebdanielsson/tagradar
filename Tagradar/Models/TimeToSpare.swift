import Foundation

/// How much of a hurry the user is in to catch a saved train by car: the drive to the boarding
/// station from where they are (Apple Maps' estimate), plus the walk from the car to the platform.
/// A snapshot in time — the user moves and traffic changes — so it is only shown while fresh.
struct TimeToSpare: Hashable, Sendable {
    /// From the car to the platform.
    static let walk: TimeInterval = 5 * 60
    /// An estimate older than this is not shown any more.
    static let freshFor: TimeInterval = 15 * 60
    /// Further ahead than this, the drive is not worth asking about yet.
    static let horizon: TimeInterval = 3 * 3600
    /// How long before it expires an estimate is renewed, so the line is replaced, not gone a while.
    static let renewalLead: TimeInterval = 3 * 60
    /// How long past "leave by" it still says "leave now"; after that the train can't be made by car.
    static let leaveNowGrace: TimeInterval = 2 * 60

    var drive: TimeInterval
    var departure: Date
    var estimatedAt: Date
    /// The boarding station the drive is to, so an estimate is never reused for another.
    var station: String?

    /// The last moment to set off and still make it.
    var leaveBy: Date {
        departure.addingTimeInterval(-drive - Self.walk)
    }

    /// When the estimate stops being shown.
    var expires: Date {
        estimatedAt.addingTimeInterval(Self.freshFor)
    }

    /// When to ask for a new estimate.
    var renewal: Date {
        expires.addingTimeInterval(-Self.renewalLead)
    }

    /// From when "leave now" is too late: the train can't be made by car any more.
    var tooLate: Date {
        leaveBy.addingTimeInterval(Self.leaveNowGrace)
    }

    func isFresh(at now: Date) -> Bool {
        now < expires
    }

    /// When to draw the line it is shown as, from `now` on: now, so the first drawing is not taken
    /// for a later moment, then when "leave by" turns into "leave now", and that into "too late by car".
    func redraws(from now: Date) -> [Date] {
        [now] + [leaveBy, tooLate].filter { $0 > now }
    }

    /// Whether a train leaving at `departure` is worth estimating the drive for at `now`: soon, but
    /// not so soon that the user must already be at the station.
    static func isWorthEstimating(departure: Date?, now: Date) -> Bool {
        guard let departure else { return false }
        let ahead = departure.timeIntervalSince(now)
        return ahead > walk && ahead < horizon
    }

    /// Whether the drive is worth asking Maps about: not when the user is already at the station,
    /// nor when it is so far that they cannot be driving there for this train.
    static func isWorthDriving(distance meters: Double) -> Bool {
        meters > 300 && meters < 150_000
    }
}
