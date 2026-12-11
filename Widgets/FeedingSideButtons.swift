import AppIntents
import SwiftUI

/// Left and Right for a running feeding, on the Active Timer widget and the Live Activity.
struct FeedingSideButtons: View {
    let timerLocalID: String
    let sides: FeedingSides
    let start: Date

    var body: some View {
        HStack(spacing: 8) {
            ForEach(FeedingSides.Side.allCases) { side in
                Button(intent: SwitchFeedingSideIntent(timerLocalID: timerLocalID, side: side)) {
                    HStack(spacing: 4) {
                        Text(side.label).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        FeedingSideTime(sides: sides, side: side, start: start)
                            .multilineTextAlignment(.trailing)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(FeedingSideBackground(selected: sides.current == side, cornerRadius: 11))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(side.label)
                .accessibilityAddTraits(sides.current == side ? .isSelected : [])
            }
        }
    }
}
