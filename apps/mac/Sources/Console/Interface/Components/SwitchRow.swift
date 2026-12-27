import ConsoleKit
import SwiftUI

/// A card's switch as a row: its title, and the switch trailing. The whole row toggles. With `sections`, it's that
/// section's, and can be dragged to another place.
struct SwitchRow: View {
    let card: Card
    var sections: Sections?

    var body: some View {
        RowButton(title: card.title, action: card.toggle) { _ in
            HStack(spacing: Theme.Space.inset) {
                if let sections { DragHandle(name: card.title, sections: sections) }
                CardSwitch(card: card)
            }
        }
        .disabled(card.isBusy)
        .accessibilityLabel(card.title)
        .accessibilityValue(card.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .moveActions(card.title, in: sections)
    }
}
