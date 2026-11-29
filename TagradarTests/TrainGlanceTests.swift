import Foundation
@testable import Tagradar
import Testing
import TrafikverketKit

@Suite("CarPlay and Smart Stack glance")
struct TrainGlanceTests {
    /// The glance a Live Activity would draw for `journey`, with station names left as signatures.
    private func glance(_ journey: TrainJourney, segment: TripSegment? = nil) -> TrainGlance {
        let snapshot = TrainSnapshot(journey: journey, segment: segment)
        let state = TrainActivityAttributes.ContentState(snapshot: snapshot, names: .empty)
        return TrainGlance(state: state, attributes: TrainActivityAttributes(snapshot: snapshot, names: .empty))
    }

    private func time(_ clock: String) -> Date {
        ISO8601DateFormatter().date(from: "2026-09-05T\(clock):00+02:00")!
    }

    /// Not left yet: Stockholm 10:00, expected 10:04 from track 5.
    private func waiting() throws -> TrainJourney {
        try TrainJourney(key: SampleRun.key, announcements: [
            SampleRun.row("1", .departure, at: "Cst", planned: "10:00", estimated: "10:04", track: "5"),
            SampleRun.row("2", .arrival, at: "U", planned: "10:40", estimated: "10:42", track: "2"),
            SampleRun.row("3", .departure, at: "U", planned: "10:42", estimated: "10:44", track: "2"),
            SampleRun.row("4", .arrival, at: "Gä", planned: "11:30", estimated: "11:30", track: "6"),
            SampleRun.row("5", .departure, at: "Gä", planned: "11:32", estimated: "11:32", track: "6"),
            SampleRun.row("6", .arrival, at: "Suc", planned: "13:00", estimated: "13:00", track: "7"),
        ])
    }

    @Test("Before boarding it counts down to the departure from the boarding stop")
    func departure() throws {
        let glance = try glance(waiting())
        #expect(glance.phase == .departure)
        #expect(glance.station == "Cst")
        #expect(glance.planned == time("10:00"))
        #expect(glance.target == time("10:04"))
        #expect(glance.delay == 240)
        #expect(glance.track == "5")
    }

    @Test("Boarding later counts down to that stop, not the run's first")
    func departureFromBoardingStop() throws {
        let glance = try glance(waiting(), segment: TripSegment(boarding: "U", alighting: nil))
        #expect(glance.phase == .departure)
        #expect(glance.station == "U")
        #expect(glance.target == time("10:44"))
        #expect(glance.track == "2")
    }

    @Test("Under way it counts down to the arrival, with the platform when the state names it")
    func arrival() throws {
        let journey = try TrainJourney(key: SampleRun.key, announcements: [
            SampleRun.row("1", .departure, at: "Cst", planned: "10:00", actual: "10:10"),
            SampleRun.row("2", .arrival, at: "U", planned: "10:40", estimated: "10:48", track: "2"),
            SampleRun.row("3", .departure, at: "U", planned: "10:42", estimated: "10:49", track: "2"),
            SampleRun.row("4", .arrival, at: "Gä", planned: "11:30", estimated: "11:35", track: "6"),
            SampleRun.row("5", .departure, at: "Gä", planned: "11:32", estimated: "11:37", track: "6"),
            SampleRun.row("6", .arrival, at: "Suc", planned: "13:00", estimated: "13:05", track: "7"),
        ])
        // Two stops after the next one, so the last of them is where the trip ends.
        let whole = glance(journey)
        #expect(whole.phase == .arrival)
        #expect(whole.station == "Suc")
        #expect(whole.target == time("13:05"))
        #expect(whole.delay == 300)
        #expect(whole.track == "7")
        // Getting off at the next stop: its platform is the next stop's.
        let short = glance(journey, segment: TripSegment(boarding: nil, alighting: "U"))
        #expect(short.station == "U")
        #expect(short.track == "2")
    }

    @Test("A full list of upcoming stops may end short of the trip, so no platform is guessed")
    func arrivalTrackUnknown() throws {
        let journey = try TrainJourney(key: SampleRun.key, announcements: [
            SampleRun.row("1", .departure, at: "Cst", planned: "10:00", actual: "10:00"),
            SampleRun.row("2", .arrival, at: "U", planned: "10:40", estimated: "10:40"),
            SampleRun.row("3", .departure, at: "U", planned: "10:42", estimated: "10:42"),
            SampleRun.row("4", .arrival, at: "Tierp", planned: "11:00", estimated: "11:00"),
            SampleRun.row("5", .departure, at: "Tierp", planned: "11:01", estimated: "11:01"),
            SampleRun.row("6", .arrival, at: "Gä", planned: "11:30", estimated: "11:30"),
            SampleRun.row("7", .departure, at: "Gä", planned: "11:32", estimated: "11:32"),
            SampleRun.row("8", .arrival, at: "Söd", planned: "12:00", estimated: "12:00"),
            SampleRun.row("9", .departure, at: "Söd", planned: "12:01", estimated: "12:01"),
            SampleRun.row("10", .arrival, at: "Suc", planned: "13:00", estimated: "13:00", track: "7"),
        ])
        #expect(glance(journey).track == nil)
    }

    @Test("Arrived and canceled have nothing to count down to")
    func terminal() throws {
        let arrived = try TrainJourney(key: SampleRun.key, announcements: [
            SampleRun.row("1", .departure, at: "Cst", planned: "10:00", actual: "10:00"),
            SampleRun.row("2", .arrival, at: "U", planned: "10:40", actual: "10:43"),
        ])
        let done = glance(arrived)
        #expect(done.phase == .arrived)
        #expect(done.station == "U")
        #expect(done.target == time("10:43"))
        #expect(!done.isCountingDown(at: time("10:00")))

        let canceled = try TrainJourney(key: SampleRun.key, announcements: [
            SampleRun.row("1", .departure, at: "Cst", planned: "10:00", canceled: true),
            SampleRun.row("2", .arrival, at: "U", planned: "10:40", canceled: true),
        ])
        let off = glance(canceled)
        #expect(off.phase == .canceled)
        #expect(off.station == "Cst")
        #expect(off.planned == time("10:00"))
        #expect(off.expected == nil)
        #expect(!off.isCountingDown(at: time("09:00")))

        // Cut short after the traveller boarded: the arrival is what is called off.
        let cutShort = try TrainJourney(key: SampleRun.key, announcements: [
            SampleRun.row("1", .departure, at: "Cst", planned: "10:00", actual: "10:00"),
            SampleRun.row("2", .arrival, at: "U", planned: "10:40", canceled: true),
        ])
        let lost = glance(cutShort)
        #expect(lost.phase == .canceled)
        #expect(lost.station == "U")
        #expect(lost.planned == time("10:40"))
    }

    @Test("Drawn once its target has passed, the glance has nothing left to count down")
    func countdownEnds() throws {
        let glance = try glance(waiting())
        #expect(glance.isCountingDown(at: time("10:03")))
        #expect(!glance.isCountingDown(at: time("10:04")))
    }

    @Test("A state from an older build, which does not name the trip's ends, falls back to the attributes")
    func olderBuildState() throws {
        let snapshot = try TrainSnapshot(journey: waiting())
        let attributes = TrainActivityAttributes(snapshot: snapshot, names: .empty)
        var state = TrainActivityAttributes.ContentState(snapshot: snapshot, names: .empty)
        state.originName = nil
        state.destinationName = nil
        state.scheduledDeparture = nil
        let glance = TrainGlance(state: state, attributes: attributes)
        #expect(glance.station == "Cst")
        #expect(glance.planned == time("10:00"))
    }

    @Test("The countdown format reads in words, to the minute, and stops at zero")
    func countdownFormat() {
        // The style `TrainGlanceView` draws, so a change to it (or to how the system formats it)
        // cannot turn the glance into a clock-like "0:12" unnoticed.
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func text(_ remaining: TimeInterval, at offset: TimeInterval = 0, _ locale: String = "en_US") -> String {
            let style = TrainGlance.countdownFormat(from: now, to: now.addingTimeInterval(remaining))
            return String(style.locale(Locale(identifier: locale)).format(now.addingTimeInterval(offset)).characters)
        }
        #expect(text(12.5 * 60) == "12 minutes")
        #expect(text(125 * 60) == "2 hours, 5 minutes")
        #expect(text(12.5 * 60, "sv_SE") == "12 minuter")
        #expect(text(12.5 * 60, at: 15 * 60) == "0 minutes")
    }

    @Test("The glance carries when its data was current, for the stale footer")
    func updatedAt() throws {
        let snapshot = try TrainSnapshot(journey: waiting())
        let state = TrainActivityAttributes.ContentState(snapshot: snapshot, names: .empty)
        let glance = TrainGlance(state: state, attributes: TrainActivityAttributes(snapshot: snapshot, names: .empty))
        #expect(glance.updatedAt == state.updatedAt)
    }
}
