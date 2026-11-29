import SwiftUI

/// The mark on the chosen row of a picker list: S05.2's routes, on both its tabs (#636).
///
/// Always laid out, and only its opacity changes, so the rows' distances stay one right-aligned
/// column whichever row is chosen. Hidden from VoiceOver: the row carries `.isSelected` instead.
struct SelectionCheckmark: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: "checkmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.cyPrimary)
            .opacity(isSelected ? 1 : 0)
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("Selected and not") {
    List {
        HStack { Text("Berkeley Hills Loop"); Spacer(); SelectionCheckmark(isSelected: true) }
        HStack { Text("Bay Trail Out and Back"); Spacer(); SelectionCheckmark(isSelected: false) }
    }
}

#Preview("Dark") {
    List {
        HStack { Text("Berkeley Hills Loop"); Spacer(); SelectionCheckmark(isSelected: true) }
    }
    .preferredColorScheme(.dark)
}
