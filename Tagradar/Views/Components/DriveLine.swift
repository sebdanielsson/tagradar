import SwiftUI

/// "18 min drive · leave by 08:02", or "leave now" once that moment has passed: how much of a
/// hurry the user is in, from where they were when the drive was estimated. Callers set the font.
struct DriveLine: View {
    let spare: TimeToSpare
    var now: Date = .now

    var body: some View {
        let minutes = Int((spare.drive / 60).rounded(.up))
        Label {
            if spare.leaveBy > now {
                Text("\(minutes) min drive · leave by \(Format.clock(spare.leaveBy))")
            } else {
                Text("\(minutes) min drive · leave now")
            }
        } icon: {
            Image(systemName: "car.fill")
        }
        .foregroundStyle(spare.leaveBy > now ? Color.secondary : Color.orange)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}
