import SwiftUI

/// A soft shadow just below an icon, as in Apple's apps. It grows with the icon.
private struct IconShadow: ViewModifier {
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.compositingGroup()
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.25), radius: min(5, 1 + size * 0.05), y: min(3, 0.5 + size * 0.04))
    }
}

extension View {
    func iconShadow(_ size: CGFloat) -> some View { modifier(IconShadow(size: size)) }
}
