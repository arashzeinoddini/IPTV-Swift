import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import ZebraDesignSystem

/// The checkout URL, as a QR code.
///
/// React uses `react-qr-code` at error-correction level **M** (`QrCodeBox.tsx:11-17`); this is
/// CoreImage's generator at the same level, which is the platform's own and needs no dependency.
///
/// **Drawn on white, always.** A QR code is read by contrast, and a dark-on-dark code on this app's
/// black background is one a phone camera will refuse. React gets a white plate from its component's
/// default; here it is explicit, because the surrounding screen is dark by design.
struct QRCodeView: View {
    let value: String

    var body: some View {
        Group {
            if let image = Self.image(for: value) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)   // a QR is not a photograph: smoothing blurs the modules
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(PaymentMetrics.qrQuietZone)
            } else {
                // React's placeholder for an empty value (`QrCodeBox.tsx:19-24`).
                Text(PaymentStrings.noQRData)
                    .zebraTextStyle(ZebraTypography.field)
                    .foregroundStyle(ZebraColors.background)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: PaymentMetrics.qrCornerRadius, style: .continuous))
    }

    /// `nil` for an empty value or a generator failure — both land on the placeholder above.
    static func image(for value: String) -> CGImage? {
        guard !value.isEmpty else { return nil }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        // CoreImage emits one pixel per module. Scaling here rather than at draw time keeps the edges
        // hard; `.interpolation(.none)` above then stops SwiftUI softening them again.
        let scaled = output.transformed(
            by: CGAffineTransform(scaleX: PaymentMetrics.qrScale, y: PaymentMetrics.qrScale)
        )
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }
}
