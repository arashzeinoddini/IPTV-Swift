






import SwiftUI

public struct ToastOverlayModifier: ViewModifier {
    let center: ToastCenter

    public init(center: ToastCenter = .shared) {
        self.center = center
    }

    public func body(content: Content) -> some View {
        content
            .overlay(
                ToastOverlay(center: center)
            )
    }
}

public extension View {
    func toastOverlay(center: ToastCenter = .shared) -> some View {
        self.modifier(ToastOverlayModifier(center: center))
    }
}
