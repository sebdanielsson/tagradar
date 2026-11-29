import Foundation
@testable import Tagradar
import Testing

@Suite("What Siri says about the next train")
struct TrainSpeechTests {
    private let now = Date(timeIntervalSince1970: 1_788_000_000)

    private func train(status: TrainJourney.Status?) -> TrainSnapshot {
        var snapshot = TrainSnapshot(favorite: FavoriteTrain(key: SampleRun.key, journey: nil))
        snapshot.productName = "SJ Snabbtåg"
        snapshot.originSignature = "U"
        snapshot.destinationSignature = "Cst"
        snapshot.status = status
        return snapshot
    }

    @Test("Before departure: when, how long from now, how late and from which track")
    func departure() {
        let expected = now.addingTimeInterval(35 * 60)
        var snapshot = train(status: .scheduled)
        snapshot.scheduledDeparture = now.addingTimeInterval(31 * 60)
        snapshot.expectedDeparture = expected
        snapshot.originTrack = "3"
        let sentence = TrainSpeech.sentence(for: snapshot, names: .empty, now: now)
        #expect(sentence.hasPrefix("SJ Snabbtåg 837 leaves U "))
        #expect(sentence.contains(TrainSpeech.relative(expected, now: now)))
        #expect(sentence.contains(Format.clock(expected)))
        #expect(sentence.contains("4 minutes late"))
        #expect(sentence.hasSuffix("from track 3."))
    }

    @Test("On time, nothing is said about lateness; one minute is singular")
    func lateness() {
        var onTime = train(status: .scheduled)
        onTime.scheduledDeparture = now.addingTimeInterval(20 * 60)
        onTime.expectedDeparture = onTime.scheduledDeparture
        #expect(!TrainSpeech.sentence(for: onTime, names: .empty, now: now).contains("late"))
        var oneLate = onTime
        oneLate.expectedDeparture = onTime.scheduledDeparture?.addingTimeInterval(60)
        #expect(TrainSpeech.sentence(for: oneLate, names: .empty, now: now).contains("1 minute late"))
    }

    @Test("A time already past, not yet reported, is now rather than minutes ago")
    func overdue() {
        #expect(TrainSpeech.relative(now.addingTimeInterval(-3 * 60), now: now) == TrainSpeech.relative(now, now: now))
        #expect(!TrainSpeech.relative(now.addingTimeInterval(-3 * 60), now: now).contains("ago"))
    }

    @Test("A day or more ahead names the calendar day, not 24-hour periods")
    func calendarDays() throws {
        let lateEvening = try #require(ISO8601DateFormatter().date(from: "2026-11-29T23:30:00+01:00"))
        let dayAfterTomorrow = try #require(ISO8601DateFormatter().date(from: "2026-12-01T06:00:00+01:00"))
        let tomorrowMorning = try #require(ISO8601DateFormatter().date(from: "2026-11-30T08:00:00+01:00"))
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        // 30.5 hours, two midnights away.
        #expect(TrainSpeech.relative(dayAfterTomorrow, now: lateEvening) == formatter.localizedString(from: DateComponents(day: 2)))
        // Under a day: hours and minutes, not just the whole hours the formatter would keep.
        #expect(TrainSpeech.relative(tomorrowMorning, now: lateEvening) == "in 8 hours, 30 minutes")
        #expect(TrainSpeech.relative(lateEvening.addingTimeInterval(119 * 60), now: lateEvening) == "in 1 hour, 59 minutes")
    }

    @Test("Under way it speaks of the arrival; arrived and canceled say just that")
    func otherStates() {
        var aboard = train(status: .enRoute)
        aboard.scheduledArrival = now.addingTimeInterval(40 * 60)
        aboard.expectedArrival = now.addingTimeInterval(46 * 60)
        let sentence = TrainSpeech.sentence(for: aboard, names: .empty, now: now)
        #expect(sentence.hasPrefix("SJ Snabbtåg 837 arrives at Cst "))
        #expect(sentence.hasSuffix("6 minutes late."))
        #expect(TrainSpeech.sentence(for: train(status: .arrived), names: .empty, now: now) == "SJ Snabbtåg 837 has arrived at Cst.")
        #expect(TrainSpeech.sentence(for: train(status: .canceled), names: .empty, now: now) == "SJ Snabbtåg 837 is canceled.")
        #expect(TrainSpeech.sentence(for: train(status: nil), names: .empty, now: now) == "SJ Snabbtåg 837 has no departure time yet.")
    }

    @Test("With nothing live loaded, a timetabled departure already past is not spoken of as now")
    func noLiveData() {
        var unloaded = train(status: nil)
        unloaded.scheduledDeparture = now.addingTimeInterval(-60 * 60)
        let clock = Format.clock(now.addingTimeInterval(-60 * 60))
        #expect(TrainSpeech.sentence(for: unloaded, names: .empty, now: now)
            == "SJ Snabbtåg 837 was due to leave U at \(clock). There is no live information right now.")
        unloaded.scheduledDeparture = now.addingTimeInterval(20 * 60)
        #expect(TrainSpeech.sentence(for: unloaded, names: .empty, now: now).hasPrefix("SJ Snabbtåg 837 leaves U in 20 minutes"))
    }

    @Test("Siri asks about trains not over by their journey, or with none cached, within the current-run window")
    func candidates() {
        func saved(_ ident: String, departsIn minutes: Double, status: TrainJourney.Status? = nil) -> TrainSnapshot {
            var snapshot = TrainSnapshot(favorite: FavoriteTrain(key: TrainKey(ident: ident, departureDate: .now), journey: nil))
            snapshot.scheduledDeparture = Date.now.addingTimeInterval(minutes * 60)
            snapshot.scheduledArrival = Date.now.addingTimeInterval((minutes + 60) * 60)
            snapshot.status = status
            return snapshot
        }
        let later = saved("3", departsIn: 300)
        let arrived = saved("1", departsIn: -90, status: .arrived)
        // No journey cached: arrived an hour and a half ago by the timetable, but within the window.
        let uncachedRecent = saved("2", departsIn: -150)
        let ids = TrainMonitor.siriCandidates([(later, true), (arrived, true), (uncachedRecent, false)]).map(\.ident)
        #expect(ids == ["2", "3"])
    }
}
