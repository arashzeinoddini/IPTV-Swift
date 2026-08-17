import SwiftUI

/// A drop shadow expressed for SwiftUI's single-layer `.shadow(color:radius:x:y:)`.
///
/// Tailwind's default shadows layer two shadows (a large ambient one plus a tight 1–2 px contact
/// one). SwiftUI has no multi-layer shadow modifier, so **each token below keeps only Tailwind's
/// dominant (ambient) layer** and drops the contact layer; on a TV, at these sizes, the contact layer
/// is not visible anyway.
public struct ZebraShadow: Sendable, Equatable {
    public let color: Color
    public let radius: CGFloat
    public let x: CGFloat
    public let y: CGFloat

    public init(color: Color, radius: CGFloat, x: CGFloat, y: CGFloat) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }

    /// `shadow-sm`.
    public static let small = ZebraShadow(color: .black.opacity(0.1), radius: 3, x: 0, y: 1)
    /// `shadow-md` (dominant layer of two).
    public static let medium = ZebraShadow(color: .black.opacity(0.1), radius: 6, x: 0, y: 4)
    /// `shadow-lg` (dominant layer of two) — every focused control.
    public static let large = ZebraShadow(color: .black.opacity(0.1), radius: 15, x: 0, y: 10)
    /// `shadow-xl` (dominant layer of two) — plan card.
    public static let xLarge = ZebraShadow(color: .black.opacity(0.1), radius: 25, x: 0, y: 20)
    /// `shadow-2xl` — sidebar.
    public static let xxLarge = ZebraShadow(color: .black.opacity(0.25), radius: 50, x: 0, y: 25)

    // MARK: - Shipped tvOS shadows (T1.5f, ground rule 4)
    //
    // These are not Tailwind tiers. They are measured off the shipping app, which casts far heavier
    // shadows than the web does — the "surface recipe" the reconciliation audit found is
    // ultraThinMaterial + a white hairline + a *heavy* shadow. Do not fold them into the tiers
    // above: `large` is still React's `shadow-lg` and other things read it.

    /// Focused control — black @ 0.3, r15, y5 (`CustomButton.swift:305-310`).
    /// Same radius as `large`, three times the alpha and half the offset.
    public static let focusedControl = ZebraShadow(color: .black.opacity(0.3), radius: 15, x: 0, y: 5)

    /// Modal / dialog card — black @ 0.5, r30, y15 (`ErrorModalView.swift:86`).
    public static let modal = ZebraShadow(color: .black.opacity(0.5), radius: 30, x: 0, y: 15)
}
