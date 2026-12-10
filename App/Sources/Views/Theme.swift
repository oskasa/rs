import SwiftUI

/// Visual constants for the app's own screens (connect, settings, error cover).
/// The PocketRisu page itself is never restyled.
enum Theme {
    static let radius: CGFloat = 16
    static let pageBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(20)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}
