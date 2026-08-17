import Foundation

/// A JSON array that **drops the elements it cannot decode** instead of failing.
///
/// This is the array-shaped half of the T1.2b lenient contract. `decodeLenientNested` already lets a
/// single malformed nested *object* degrade to `nil`; a feed row is a *list*, and one unrecognizable
/// card in a list of ten must not delete the other nine. Swift's synthesized `[T]` decoding is
/// all-or-nothing, which is exactly the cascade **KI-23** describes, one level up.
///
/// So models that must reject a genuinely unusable element (`FeedItem` rejects an unknown `type`) can
/// throw freely: the enclosing page swallows the throw and the row loses one card. `dropped` records
/// how many, so a service can log it instead of silently shrinking a page.
///
/// ## Why the element wrapper and not `try? container.decode` in a loop
///
/// The familiar `while !container.isAtEnd { if let x = try? container.decode(T.self) … }` idiom depends
/// on an undocumented detail — whether a *failed* `decode` advanced `currentIndex`. Get it wrong in
/// either direction and you either skip a good element or loop forever. Decoding
/// `[FailableElement<T>]` instead hands the advancing back to the synthesized array decoder, because
/// `FailableElement.init(from:)` **cannot** throw.
public struct LossyDecodedArray<Element: Decodable & Sendable>: Decodable, Sendable {
    public let elements: [Element]
    /// How many entries failed to decode. Diagnostics only — never branched on.
    public let dropped: Int

    public init(elements: [Element], dropped: Int = 0) {
        self.elements = elements
        self.dropped = dropped
    }

    public init(from decoder: Decoder) throws {
        let wrapped = try [FailableElement<Element>](from: decoder)
        elements = wrapped.compactMap(\.value)
        dropped = wrapped.count - elements.count
    }

    /// One array slot whose decoding never fails.
    private struct FailableElement<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: Decoder) throws {
            value = try? Value(from: decoder)
        }
    }
}
