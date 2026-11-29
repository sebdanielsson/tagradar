# CarPlay

Tågradar has no CarPlay app and can't have one. What it has is what iOS 26 opened to every app: small widgets beside the CarPlay Dashboard and Live Activities on it. The question both answer is the one from [#107](https://github.com/sebdanielsson/tagradar/issues/107): how much of a hurry am I in on the way to the station?

## What CarPlay allows

| Surface | Since | What it shows | Interaction |
| --- | --- | --- | --- |
| Live Activity | iOS 26 | The activity's small family (`.supplementalActivityFamilies([.small])`), the same one as the Apple Watch Smart Stack. Without it, the Dynamic Island's compact leading and trailing views. Shown on the Dashboard, or as a notification when the Dashboard isn't on screen. | None |
| Widgets | iOS 26 | Any `systemSmall` widget, to the left of the Dashboard. Full colour, background removed, CarPlay's own margins, like StandBy. | Buttons and toggles on touchscreens. A tap only opens an app that has its own CarPlay app, so never Tågradar. |

Not possible, so don't try:

- **A CarPlay app or CarPlay templates.** They need an entitlement in one of Apple's categories (audio, video, messaging and VoIP, navigation, EV charging, fueling, parking, public safety, quick food ordering, voice-based conversational apps, driving task). iOS 27 added none for public transport.
- **Opening Tågradar from a widget or Live Activity in CarPlay.**
- **Live Activity buttons in CarPlay.** CarPlay doesn't show them.

There is no environment value for "this is CarPlay". CarPlay and StandBy both draw `systemSmall` with `showsWidgetContainerBackground == false`, and both are read from arm's length, so a widget layout for one is one for the other.

The phone is usually locked while it's in CarPlay. Anything a widget reads has to be readable then. Data protection classes A and B are not, which is why `Keychain` stores the user's API key with `kSecAttrAccessibleAfterFirstUnlock` and the SwiftData store keeps the default (class C).

## The glance

`TrainGlance` (`Tagradar/Models`) reduces a followed train to one moment to count towards:

- before boarding, the departure from the boarding stop;
- once under way, the arrival at the alighting stop, which is also what someone meeting the train wants;
- once arrived or canceled, only the status.

`TrainGlanceView` (`TagradarWidgets/Shared`) draws it in three lines: train number, station and track; the countdown, the largest line, in the delay's colour; the planned and expected times. The countdown is `Text(.currentDate, format: .timer(countingDownIn:showsHours:maxFieldCount:maxPrecision: .seconds(60)))`, which reads "12 minutes" or "1 hour, 5 minutes" ("12 minuter" in Swedish). The system keeps it current with no update, in minutes rather than a ticking seconds counter, and it stops at zero when the moment passes. `.reference(to:)` would read "in 12 minutes" but runs on into "3 minutes ago" and rounds "2 h 5 min" to "in 2 hours". A Live Activity can't redraw itself when the moment comes, so a target already past when the view is drawn reads "Departing now" or "Arriving now" until the next push says what happened. When updates stop arriving (`context.isStale`), the countdown dims and the footer says "Updated HH:MM", as the Lock Screen banner does.

It is built only from `ContentState` fields that already exist, so the push server needed no change. Alerts the server sends with a push, such as a track change, reach CarPlay as notifications on their own.

## Widgets

- **Saved train, small:** where it is drawn without its background (CarPlay, StandBy, the iPad Lock Screen), it shows the same `TrainGlanceView` as the Live Activity, built with `TrainGlance(snapshot:names:)`. A second timeline entry at the countdown's target makes it say "Departing now" on time instead of at the next reload.
- **Departures, small:** the next train as a countdown, its time, destination and track, then the two after it. For this size only, the timeline has an entry at each departure in the next hour, so the countdown moves on to the following train without a reload. The first entry also shows a train past its time whose departure hasn't been reported, as "Departing now".
- **Departures, filtered to a destination:** an optional second station on the widget ("Uppsala C → Stockholm C") keeps only trains that call there later. Trafikverket can't filter by a later stop, so the board's train numbers are looked up among the destination's arrivals (`TrainService.arrivals(to:idents:start:hours:)`) and paired by run (`TrainService.pairing`). Each row then shows when the train gets there.
- **Boards in general:** fetched from half an hour back, so a delayed train still at the platform stays until its departure is reported. Times prefer the actual time, then the estimate, then the timetable.

## Starting before departure

A Live Activity only exists once someone taps Follow, and nobody should have to open the app before driving to the station. With **Settings → Live Activities → Start before departure** (off, 30, 60 or 90 minutes; off by default), `LiveActivityController.syncScheduled` keeps an activity scheduled for each of the next two saved trains, using iOS 26's `Activity.request(…, alertConfiguration:start:)`. iOS starts it at that time even if the app isn't running, with an alert that takes the place of the 30-minute reminder.

- **Requests only from the foreground.** ActivityKit takes requests from the foreground only, so `TrainMonitor` schedules after saving or unsaving a train, on every foreground pass, and when the setting changes. A background pass requests nothing, but it does end the scheduled starts whose train no longer qualifies (unsaved, canceled or under way, muted, or the setting off), since ending is allowed there; iOS starts the rest on time.
- **What gets scheduled.** Saved trains that haven't left and aren't muted, whose start time (departure, estimate preferred, minus the lead) is between one minute and a day ahead. A start already past is left to Follow. A pending start that moves by five minutes or more, or whose boarding stop or track changes, is ended and requested again, since the alert text is fixed when the activity is scheduled; smaller shifts are left alone, and so is a start due within the minute. The 30-minute reminder stays withdrawn after the activity has started.
- **No second activity.** Follow ends a pending start for the same train first: a scheduled start creates its own activity even when one is already running (FB25210471). A run whose activity has started once, by itself or with Follow, is not scheduled again, so an activity the user dismissed stays dismissed.
- **Updates once it starts.** A pending activity isn't registered with the push server. When it starts, `reconcile` (on launch, at the start of every refresh, or right away if the app is running) follows it like any other: `TrainMonitor` updates it, and its push token goes to the server. If the app hasn't run since the start, the activity shows its scheduled content until the next background refresh. Whether iOS delivers the token at start without the app running is not documented; this has to be checked on a TestFlight build, because a Personal Team build can't receive pushes.
- **Pending activities are invisible otherwise.** A pending activity doesn't say when it will start, so the controller keeps each scheduled train's activity ID, start, boarding stop and track in the App Group defaults (`liveActivity.scheduled`), along with the runs already started (`liveActivity.startedRuns`, `liveActivity.autoStartedRuns`). Whether ActivityKit lists pending activities in `Activity.activities` is not documented: a scheduled start that isn't listed is kept until its start time rather than taken for started, but then Follow can't end it first. Check on a device.

## Siri

Siri answers without a CarPlay app or entitlement, and talking is what a driver can do. Two App Shortcuts (`Tagradar/Intents/TrainIntents.swift`) work with no setup, in English and Swedish (`AppShortcuts.xcstrings`):

- **"When does my train leave in Tågradar"** / **"När går mitt tåg i Tågradar"** (`NextTrainIntent`): one sentence about the next saved train, freshly loaded. For example: "SJ Snabbtåg 537 leaves Uppsala C in 35 minutes, at 08:19, 4 minutes late, from track 3." Once the train is under way it gives the arrival instead (`TrainSpeech`).
- **"Follow my train in Tågradar"** / **"Följ mitt tåg i Tågradar"** (`FollowNextTrainIntent`): starts the next saved train's Live Activity, so it appears on the Dashboard. It's a `LiveActivityIntent`, the kind of intent that may start an activity while the app is in the background. A train that leaves more than eight hours from now only gets the answer and why: iOS ends an activity after eight hours, so it would be gone before the train leaves. Asking again closer to departure, or the automatic start when it is on, starts it. A start before departure already scheduled is kept, and Siri says when it comes, when an activity started now would end before the train arrives.

"Next" is the first saved train that isn't over, in the same order as the saved list and the widgets (`TrainSnapshot.listedBefore`). The intents get `TrainMonitor` and `LiveActivityController` from `AppDependencyManager`, which `TagradarApp` sets up when it starts, because Siri may launch the app in the background just to run one. Whether Siri in CarPlay runs a third-party shortcut that answers with dialog is not documented; check it in the CarPlay Simulator.

## Time to spare

The literal answer to "how much of a hurry am I in": the drive to the boarding station from where the user is, and when to leave. `TravelTime` asks Apple Maps (`MKDirections.calculateETA`, by car) and returns a `TimeToSpare`, where leave by = departure − drive − five minutes from the car to the platform.

- **Where it shows:** in the train view for a saved train ("18 min drive · leave by 08:02", "leave now" once that has passed, "too late by car" two minutes after), and as a fourth line in the small saved-train widget's glance in CarPlay and StandBy.
- **When:** only for a train that hasn't left and leaves within three hours, and only when the station is between 300 m and 150 km away in a straight line. The app never asks for location permission for this; it uses the permission the map already has. The widget needs that permission extended to widgets (`NSWidgetWantsLocation`), and uses the last known position if it is under ten minutes old.
- **How fresh:** an estimate is shown for 15 minutes and then dropped. The widget adds timeline entries at "leave by", at "too late by car" and at expiry so the line changes on time, but it only gets a new estimate when WidgetKit reloads it: it asks for a reload three minutes before the estimate expires, and the reload budget decides whether it gets one. The train view checks every minute and asks Maps again three minutes before its estimate expires, keeping the old one on screen until the new one arrives; it stops five minutes before departure, when the user should be at the station, while the widget line stays until the train leaves. How often a CarPlay widget really reloads is worth measuring on a device.
- **Privacy:** the position goes to Apple Maps only, never to Trafikverket or the push server (`PRIVACY.md`).

## Testing

- The CarPlay Simulator (Additional Tools for Xcode) with a real iPhone connected over USB. Lock the phone, and check light and dark mode.
- The iOS Simulator's CarPlay window (I/O → External Displays → CarPlay) for a first rough look.
- The Apple Watch Smart Stack shows the same small family.
- A Personal Team build can't receive Live Activity pushes, so its activity only changes while the app runs. That is enough to check the layout. Push behaviour needs a TestFlight build.
