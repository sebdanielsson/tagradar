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
}
