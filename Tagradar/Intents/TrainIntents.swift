import AppIntents
import Foundation
import TrafikverketKit

/// "When does my train leave?", answered out loud without opening the app, so it works hands-free
/// and in CarPlay, where Tågradar has no app of its own: the next saved train, freshly loaded.
struct NextTrainIntent: AppIntent {
    static let title: LocalizedStringResource = "Next saved train"
    static let description = IntentDescription("Says when your next saved train leaves, how late it is and from which track.")

    @Dependency private var monitor: TrainMonitor

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let train = await monitor.nextSavedTrain() else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "You have no upcoming saved trains.")))
        }
        return .result(dialog: IntentDialog(stringLiteral: TrainSpeech.sentence(for: train, names: monitor.currentNames)))
    }
}

/// "Follow my train": starts the next saved train's Live Activity from Siri, so it appears on the
/// Lock Screen and the CarPlay Dashboard without touching the phone. A `LiveActivityIntent` because
/// that is what may start an activity while the app is in the background.
struct FollowNextTrainIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Follow next saved train"
    static let description = IntentDescription(
        "Starts the Live Activity for your next saved train, on the Lock Screen and the CarPlay Dashboard."
    )

    @Dependency private var monitor: TrainMonitor
    @Dependency private var activities: LiveActivityController

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let train = await monitor.nextSavedTrain() else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "You have no upcoming saved trains.")))
        }
        let names = monitor.currentNames
        let sentence = TrainSpeech.sentence(for: train, names: names)
        // Only a train that still has somewhere to go gets an activity; the rest just get the answer.
        guard train.status == .scheduled || train.status == .enRoute || train.status == nil else {
            return .result(dialog: IntentDialog(stringLiteral: sentence))
        }
        // Siri may have woken the app without making it active, so it has not caught up with
        // activities that started, or were dismissed, meanwhile.
        activities.restore()
        // Followed already (from the app, or a start before departure): left as it is, rather than
        // judged anew or overwritten with what Siri just loaded.
        if activities.isFollowing(train.id) {
            await activities.awaitPushRegistration(train.id)
            let following = String(localized: "Following \(train.displayName).")
            return .result(dialog: IntentDialog(stringLiteral: "\(following) \(sentence)"))
        }
        guard activities.isAvailable else {
            let off = String(localized: "Live Activities are turned off for Tågradar.")
            return .result(dialog: IntentDialog(stringLiteral: "\(off) \(sentence)"))
        }
        // A start before departure that will last further into the trip than one started now: kept.
        if let start = activities.scheduledStart(for: train.id), LiveActivityController.keepsScheduledStart(train, start: start) {
            let clock = Format.clock(start)
            let starts = SwedishTime.calendar.isDateInToday(start)
                ? String(localized: "Live Activity starts at \(clock)")
                : String(localized: "Live Activity starts tomorrow at \(clock)")
            return .result(dialog: IntentDialog(stringLiteral: "\(sentence) \(starts)."))
        }
        guard !LiveActivityController.isTooEarlyToFollow(train) else {
            let early = String(localized: "It is too early to follow it: a Live Activity lasts at most eight hours.")
            return .result(dialog: IntentDialog(stringLiteral: "\(sentence) \(early)"))
        }
        do {
            try activities.follow(train, names: names)
        } catch {
            // Still worth hearing when the train leaves.
            let failed = String(localized: "Could not start Live Activity")
            return .result(dialog: IntentDialog(stringLiteral: "\(failed). \(sentence)"))
        }
        // Siri may have launched the app just for this: register the activity with the push server
        // before answering, after which iOS can suspend the app.
        await activities.awaitPushRegistration(train.id)
        let following = String(localized: "Following \(train.displayName).")
        return .result(dialog: IntentDialog(stringLiteral: "\(following) \(sentence)"))
    }
}

/// The phrases Siri knows without setup. Swedish ones are in `AppShortcuts.xcstrings`.
struct TagradarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextTrainIntent(),
            phrases: [
                "When does my train leave in \(.applicationName)",
                "Next train in \(.applicationName)",
            ],
            shortTitle: "Next train",
            systemImageName: "train.side.front.car"
        )
        AppShortcut(
            intent: FollowNextTrainIntent(),
            phrases: [
                "Follow my train in \(.applicationName)",
            ],
            shortTitle: "Follow train",
            systemImageName: "dot.radiowaves.left.and.right"
        )
    }
}
