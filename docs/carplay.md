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

## Testing

- The CarPlay Simulator (Additional Tools for Xcode) with a real iPhone connected over USB. Lock the phone, and check light and dark mode.
- The iOS Simulator's CarPlay window (I/O → External Displays → CarPlay) for a first rough look.
- The Apple Watch Smart Stack shows the same small family.
- A Personal Team build can't receive Live Activity pushes, so its activity only changes while the app runs. That is enough to check the layout. Push behaviour needs a TestFlight build.
